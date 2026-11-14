"""tools/ui/extract_hud_art.py — the HUD art cut from the reference screenshot
(artifacts/ui/hud_ref.png, 1672 x 940, the picture the user sent): every
icon and skill glyph is lifted from it at its exact place and size, cleaned
up and written at 4x the game's logical pixels (1280 x 720 canvas, so a
reference pixel is 0.7656 logical px).

  * cream icons (gift, shop, bag, bell, menu, trophy, people, pin, swords,
    book, small bag, pause): the cream pixels are the shape (warm, light),
    gold pixels the gift's ribbon; the mask is upsampled 8x, smoothed and
    thresholded, then drawn flat cream with a gentle top-to-bottom shade and
    the reference's dark outline around it. The pin is mirrored from its
    left half (the mouse pointer covers its right side in the picture) and
    the swords from theirs (the level badge covers their lower right);
  * colour icons (coin, heart, warning mark, sun): the colourful pixels, holes
    filled, their own colours kept (the edge band takes the nearest inside
    colour so no background bleeds in);
  * skill glyphs and the attack sword: the white pixels inside each disc,
    with a dark outline.

Writes assets/ui/hud/<name>.png and assets/ui/hud/layout.json: for each
image its rectangle in logical px (top-left corner of the 1280 x 720 canvas)
and the corner it is anchored to, so GameHUD places it where it is in the
picture.
    python tools/ui/extract_hud_art.py
"""
import json
import math
import os

import numpy as np
from PIL import Image
from scipy import ndimage

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
REF = os.path.join(ROOT, "artifacts", "ui", "hud_ref.png")
OUT = os.path.join(ROOT, "assets", "ui", "hud")
S = 1280.0 / 1672.0  # reference px -> logical px
K = 4.0  # output px per logical px
UP = 8  # working upsample of the reference

CREAM = np.array([255, 251, 236], float)
CREAM_LOW = np.array([240, 230, 202], float)
GOLD = np.array([233, 181, 63], float)
OUTLINE = np.array([16, 40, 48], float)

# name: (box in reference px, anchor, kind, extra)
ICONS = {
    "gift": ((1284, 24, 1340, 84), "tr", "cream", {}),
    "shop": ((1356, 24, 1414, 84), "tr", "cream", {}),
    "bag": ((1432, 24, 1488, 84), "tr", "cream", {}),
    "bell": ((1506, 24, 1560, 84), "tr", "cream", {}),
    "menu": ((1584, 24, 1640, 84), "tr", "cream", {}),
    "trophy": ((22, 212, 82, 272), "tl", "cream", {"sym": 52.0}),
    "people": ((20, 286, 82, 348), "tl", "cream", {}),
    "pin": ((28, 364, 78, 422), "tl", "cream", {"mirror": True}),
    "swords": ((24, 24, 94, 98), "tl", "cream", {"mirror": True, "axis": 59.0, "cut_badge": (83.7, 89.5, 21.5)}),
    "book": ((552, 856, 600, 900), "bc", "cream", {}),
    "bag_small": ((616, 856, 662, 900), "bc", "cream", {}),
    "pause": ((688, 856, 726, 900), "bc", "cream", {}),
    "coin": ((1444, 98, 1478, 132), "tr", "colour", {}),
    "heart": ((1566, 99, 1604, 131), "tr", "colour", {}),
    "warn": ((1361, 160, 1394, 193), "tr", "colour", {}),
    "sun": ((32, 682, 77, 727), "bl", "colour", {}),
}

# skill discs fitted on the picture: centre (ref px), outer radius (ref px)
SKILLS = {
    "heal": (1490.9, 622.7, 32.0), "fireflies": (1555.9, 610.8, 31.0), "fan": (1620.3, 611.3, 30.8),
    "water": (1432.0, 658.3, 34.2), "meditate": (1533.1, 701.4, 34.2), "shield": (1604.6, 694.2, 34.1),
    "star_leap": (1382.7, 709.6, 35.1), "parry": (1471.1, 735.3, 33.6), "kick": (1349.6, 776.9, 35.1),
    "dash": (1438.9, 796.3, 33.9), "quake": (1343.2, 848.7, 36.3), "kame": (1438.0, 864.4, 35.6),
    "stick": (1574.5, 827.0, 75.0),
}


def load():
    return np.asarray(Image.open(REF).convert("RGB")).astype(float)


def crop_up(img, box):
    x0, y0, x1, y1 = box
    c = Image.fromarray(img[y0:y1, x0:x1].astype(np.uint8))
    c = c.resize(((x1 - x0) * UP, (y1 - y0) * UP), Image.BICUBIC)
    return np.asarray(c).astype(float)


def smooth_mask(m, sigma=UP * 0.35):
    f = ndimage.gaussian_filter(m.astype(float), sigma)
    return f > 0.5


def keep_big(m, min_frac=0.02):
    lab, n = ndimage.label(m)
    if n == 0:
        return m
    sizes = ndimage.sum(m, lab, range(1, n + 1))
    keep = np.zeros_like(m)
    for i, s in enumerate(sizes):
        if s >= min_frac * sizes.max():
            keep |= lab == i + 1
    return keep


def drop_border(m, margin=UP * 5):
    """Removes the pieces touching the crop's edge or lying wholly in its outer
    band (wave glints, a neighbour's edge: scenery, not the icon)."""
    lab, n = ndimage.label(m)
    edge = set(np.unique(np.concatenate([lab[0], lab[-1], lab[:, 0], lab[:, -1]]))) - {0}
    h, w = m.shape
    for i, sl in enumerate(ndimage.find_objects(lab)):
        y0, y1, x0, x1 = sl[0].start, sl[0].stop, sl[1].start, sl[1].stop
        if y1 <= margin or y0 >= h - margin or x1 <= margin or x0 >= w - margin:
            edge.add(i + 1)
    return m & ~np.isin(lab, list(edge))


def inside_badge(shape, box, badge, grow=0.0):
    cx, cy, rr = badge
    yy, xx = np.mgrid[0:shape[0], 0:shape[1]]
    X = box[0] + (xx + 0.5) / UP
    Y = box[1] + (yy + 0.5) / UP
    return (X - cx) ** 2 + (Y - cy) ** 2 < (rr + grow) ** 2


def drop_unoutlined(m, lum):
    """Keeps only the pieces ringed by the icons' dark outline: a glint on the
    water has bright teal round it, an icon part a dark band."""
    lab, n = ndimage.label(m)
    keep = np.zeros_like(m)
    for i in range(1, n + 1):
        c = lab == i
        ring = ndimage.binary_dilation(c, iterations=int(UP * 1.6)) & ~ndimage.binary_dilation(c, iterations=int(UP * 0.5))
        if ring.any() and np.percentile(lum[ring], 30) < 90:  # thin parts (a handle) see water through their hole
            keep |= c
    return keep


def mirror_axis(m):
    ys, xs = np.nonzero(m)
    top = ys < np.percentile(ys, 45)
    return xs[top].mean() if top.any() else m.shape[1] / 2


def mirror_left(m, axis):
    out = m.copy()
    h, w = m.shape
    for x in range(w):
        src = int(round(2 * axis - x))
        if x > axis and 0 <= src < w:
            out[:, x] = m[:, src]
    return out


def compose(fill_rgb, fill_a, outline_px):
    """fill_rgb HxWx3, fill_a HxW (0..1): dark outline grown outline_px around the shape."""
    dist = ndimage.distance_transform_edt(fill_a < 0.5)
    ring = np.clip(1.0 - (dist - outline_px) / 2.0, 0.0, 1.0) * (fill_a < 0.5)
    rgb = fill_rgb * fill_a[..., None] + OUTLINE * ring[..., None] * (1 - fill_a[..., None])
    a = np.clip(fill_a + ring * 0.85 * (1 - fill_a), 0, 1)
    rgb = np.where(a[..., None] > 0, rgb / np.maximum(a[..., None], 1e-6), 0)
    return np.dstack([np.clip(rgb, 0, 255), a * 255]).astype(np.uint8)


def cream_icon(img, box, extra):
    a = crop_up(img, box)
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    lum = a.mean(2)
    # the midpoint between the cream (~235) and the dark outline (~40): edges
    # land where the reference's anti-aliased edge is; near-white highlights
    # (the pause bars) count too. Bright scenery outside the outline touches
    # the crop border and is dropped below.
    cream = lum > 138
    gold = (r > 175) & (g > 125) & (b < 125) & (r - b > 75)
    if "cut_badge" in extra:
        cx, cy, rr = extra["cut_badge"]
        yy, xx = np.mgrid[0:a.shape[0], 0:a.shape[1]]
        X = box[0] + (xx + 0.5) / UP
        Y = box[1] + (yy + 0.5) / UP
        inside = (X - cx) ** 2 + (Y - cy) ** 2 < rr * rr
        cream &= ~inside
        gold &= ~inside
    shape = keep_big(drop_unoutlined(drop_border(smooth_mask(cream | gold, UP * 0.2)), lum), 0.01)
    gold_m = smooth_mask(gold) & shape
    shape = ndimage.binary_erosion(shape, iterations=3) # the threshold sits a hair outside the reference's cream edge
    if "sym" in extra:
        # a symmetric icon whose one side is lost against bright water: union with its mirror image
        axis = (extra["sym"] - box[0]) * UP
        shape = shape | shape[:, np.clip(np.round(2 * axis - np.arange(shape.shape[1])).astype(int), 0, shape.shape[1] - 1)]
    if extra.get("mirror") and "cut_badge" in extra:
        # the badge hides the back sword's grip: the front sword mirrored is
        # the back one, so only the hidden part is taken from the mirror image
        axis = (extra["axis"] - box[0]) * UP
        mir = shape[:, np.clip(np.round(2 * axis - np.arange(shape.shape[1])).astype(int), 0, shape.shape[1] - 1)]
        shape = shape | (mir & inside_badge(shape.shape, box, extra["cut_badge"], 3.0))
    elif extra.get("mirror"):
        axis = extra.get("axis", None)
        axis = mirror_axis(shape) if axis is None else (axis - box[0]) * UP
        shape = mirror_left(shape, axis)
        gold_m = mirror_left(gold_m, axis) & shape
    h = shape.shape[0]
    t = np.linspace(0, 1, h)[:, None, None]
    fill = CREAM * (1 - t * 0.55) + CREAM_LOW * (t * 0.55)
    fill = np.broadcast_to(fill, shape.shape + (3,)).copy()
    fill[gold_m] = GOLD
    alpha = ndimage.gaussian_filter(shape.astype(float), UP * 0.12)
    return compose(fill, alpha, UP * 1.1)


def colour_icon(img, box):
    a = crop_up(img, box)
    sat = a.max(2) - a.min(2)
    colourful = (sat > 70) & (a[..., 0] > 140)
    m = keep_big(smooth_mask(colourful), 0.03)  # the sun's rays are small separate pieces
    m = ndimage.binary_fill_holes(m)
    inner = ndimage.binary_erosion(m, iterations=int(UP * 0.8))
    _, idx = ndimage.distance_transform_edt(~inner, return_indices=True)
    rgb = a[idx[0], idx[1]]
    alpha = ndimage.gaussian_filter(m.astype(float), UP * 0.12)
    return np.dstack([np.clip(rgb, 0, 255), alpha * 255]).astype(np.uint8)


def skill_glyph(img, cx, cy, R, attack):
    h = R * (0.66 if not attack else 0.72)
    box = (int(math.floor(cx - h)), int(math.floor(cy - h)), int(math.ceil(cx + h)), int(math.ceil(cy + h)))
    a = crop_up(img, box)
    lum = a.mean(2)
    sat = a.max(2) - a.min(2)
    yy, xx = np.mgrid[0:a.shape[0], 0:a.shape[1]]
    X = box[0] + (xx + 0.5) / UP
    Y = box[1] + (yy + 0.5) / UP
    disc = (X - cx) ** 2 + (Y - cy) ** 2 < (R * (0.62 if not attack else 0.7)) ** 2
    if attack:
        white = (lum > 150) & (sat < 70) & disc
    else:
        white = (lum > 178) & (sat < 80) & disc
    m = keep_big(smooth_mask(white), 0.05)
    fill = np.zeros(m.shape + (3,))
    fill[:] = (255, 255, 255)
    if attack:
        grey = (lum < 222) & m
        fill[smooth_mask(grey) & m] = (208, 204, 210)
    alpha = ndimage.gaussian_filter(m.astype(float), UP * 0.12)
    return compose(fill, alpha, UP * (0.9 if not attack else 1.0)), box


def save(name, rgba, box, anchor, layout):
    w = max(1, int(round((box[2] - box[0]) * S * K)))
    h = max(1, int(round((box[3] - box[1]) * S * K)))
    im = Image.fromarray(rgba, "RGBA").resize((w, h), Image.LANCZOS)
    im.save(os.path.join(OUT, name + ".png"))
    layout[name] = {"rect": [round(box[0] * S, 2), round(box[1] * S, 2), round((box[2] - box[0]) * S, 2), round((box[3] - box[1]) * S, 2)], "anchor": anchor}


def main():
    os.makedirs(OUT, exist_ok=True)
    img = load()
    layout = {}
    for name, (box, anchor, kind, extra) in ICONS.items():
        rgba = cream_icon(img, box, extra) if kind == "cream" else colour_icon(img, box)
        save(name, rgba, box, anchor, layout)
    for name, (cx, cy, R) in SKILLS.items():
        rgba, box = skill_glyph(img, cx, cy, R, name == "stick")
        save("skill_" + name, rgba, box, "br", layout)
        layout["skill_" + name]["disc"] = [round(cx * S, 2), round(cy * S, 2), round(R * S, 2)]
    with open(os.path.join(OUT, "layout.json"), "w", encoding="utf-8") as f:
        json.dump(layout, f, indent=1)
    print("wrote %d images to %s" % (len(layout), OUT))


if __name__ == "__main__":
    main()
