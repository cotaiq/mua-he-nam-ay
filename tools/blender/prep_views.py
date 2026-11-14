# Cuts artifacts/blender/turnaround.webp (3 x 2 sheet of the boy) into six views, separates the figure
# from the grey background and writes views/<name>.png (RGBA) and views/<name>_mask.png.
import json
import numpy as np
from PIL import Image
from scipy import ndimage as ndi

A = r"D:\game\artifacts\blender"
im = np.array(Image.open(A + r"\turnaround.webp").convert("RGB")).astype(np.float32)
XS = [(0, 509), (513, 1024), (1027, 1536)]
YS = [(0, 466), (509, 968)]  # label strips cut off
NAMES = [["front", "left_34", "left"], ["back", "right", "right_34"]]
info = {}
for r, (y0, y1) in enumerate(YS):
    for c, (x0, x1) in enumerate(XS):
        t = im[y0:y1, x0:x1]
        h, w, _ = t.shape
        # background: a smooth plane fitted to the tile's border pixels
        yy, xx = np.mgrid[0:h, 0:w]
        border = np.zeros((h, w), bool)
        border[:6, :] = border[-6:, :] = border[:, :6] = border[:, -6:] = True
        X = np.stack([np.ones(border.sum()), xx[border], yy[border]], 1)
        bg = np.zeros_like(t)
        for ch in range(3):
            coef, *_ = np.linalg.lstsq(X, t[..., ch][border], rcond=None)
            bg[..., ch] = coef[0] + coef[1] * xx + coef[2] * yy
        diff = np.abs(t - bg).max(axis=2)
        sat = t.max(axis=2) - t.min(axis=2)
        fg = (diff > 14) | (sat > 18)
        fg = ndi.binary_opening(fg, iterations=1)
        lab, n = ndi.label(fg)
        sizes = ndi.sum(fg, lab, range(1, n + 1))
        keep = np.isin(lab, 1 + np.argsort(sizes)[::-1][:1])
        # the drop shadow under the feet: low saturation, slightly darker than the background
        shadow = (sat < 12) & ((bg - t).mean(axis=2) > -2) & (t.max(axis=2) > 140) & (yy > h * 0.62)  # grey floor shadow, also between the legs
        keep &= ~shadow
        keep = ndi.binary_fill_holes(ndi.binary_closing(keep, iterations=2))
        lab, n = ndi.label(keep)
        sizes = ndi.sum(keep, lab, range(1, n + 1))
        keep = lab == (1 + int(np.argmax(sizes)))
        ys, xs = np.where(keep)
        name = NAMES[r][c]
        info[name] = {"top": int(ys.min()), "bottom": int(ys.max()), "left": int(xs.min()), "right": int(xs.max()), "w": w, "h": h}
        rgba = np.dstack([t, keep * 255]).astype(np.uint8)
        Image.fromarray(rgba, "RGBA").save(A + r"\views\%s.png" % name)
        Image.fromarray((keep * 255).astype(np.uint8)).save(A + r"\views\%s_mask.png" % name)
json.dump(info, open(A + r"\views\views.json", "w"), indent=1)
for k, v in info.items():
    print(k, v, "height px", v["bottom"] - v["top"])

# colour tiles for projection: the figure's colours bled outward past its outline (no grey at the edges)
for name in [n for row in NAMES for n in row]:
    rgba = np.array(Image.open(A + r"\views\%s.png" % name)).astype(np.float32)
    rgb = rgba[..., :3].copy()
    filled = rgba[..., 3] > 128
    core = ndi.binary_erosion(filled, iterations=1)  # the outline's own anti-aliased ring goes too
    filled = core.copy()
    for _ in range(20):
        acc = np.zeros_like(rgb)
        cnt = np.zeros(filled.shape, np.float32)
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            sh = np.roll(filled, (dy, dx), axis=(0, 1))
            acc += np.roll(rgb, (dy, dx), axis=(0, 1)) * sh[..., None]
            cnt += sh
        grow = (~filled) & (cnt > 0)
        rgb[grow] = acc[grow] / cnt[grow][:, None]
        filled |= grow
    Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8)).save(A + r"\views\%s_rgb.png" % name)
print("colour tiles written")
