# Makes the projection atlas for the boy from tools/blender/reference_front.png:
# left half = the reference (silhouette colours bled outward so side faces do not
# streak), right half = the same with the face, scarf, pocket and placket painted
# out (what the back of the body shows). Also writes boy_colours.json.
import json
import numpy as np
from PIL import Image, ImageFilter

SRC = r"D:\game\artifacts\blender\reference_front.png"
OUT = r"D:\game\artifacts\blender\boy_atlas.png"
OUT_HAIR = r"D:\game\artifacts\blender\boy_hair_atlas.png"
im = Image.open(SRC).convert("RGBA")
W, H = im.size
a = np.array(im).astype(np.float32)
alpha = a[..., 3] > 128
rgb = a[..., :3].copy()
orig_rgb = rgb.copy()  # before the silhouette bleed


def mean_of(x0, x1, y0, y1, mask=None):
    reg = rgb[y0:y1, x0:x1].reshape(-1, 3)
    if mask is not None:
        reg = reg[mask(reg)]
    return reg.mean(axis=0) if len(reg) else np.array([128, 128, 128.0])


skin = mean_of(470, 520, 335, 365)
shirt = mean_of(440, 520, 640, 700, lambda r: r.min(axis=1) > 200)
navy = mean_of(450, 520, 820, 900)
red = mean_of(500, 560, 520, 560, lambda r: (r[:, 0] > 150) & (r[:, 1] < 90))
hairpx = rgb[100:230, 400:690].reshape(-1, 3)
hair = np.median(hairpx[hairpx.max(axis=1) < 90], axis=0)
arm = mean_of(60, 250, 498, 516, lambda r: (r[:, 0] > 200) & (r[:, 0] > r[:, 1]) & (r[:, 1] > r[:, 2]))
leg = mean_of(400, 470, 1080, 1180, lambda r: (r[:, 0] > 200) & (r[:, 0] > r[:, 1]) & (r[:, 1] > r[:, 2]))
body_skin = (arm + leg) / 2
cols = {k: [round(float(c)) for c in v] for k, v in {"skin": skin, "body_skin": body_skin, "shirt": shirt, "navy": navy, "red": red, "hair": hair}.items()}
print(cols)
json.dump(cols, open(r"D:\game\artifacts\blender\boy_colours.json", "w"))

# bleed colours outward over the transparent area
filled = alpha.copy()
for _ in range(48):
    acc = np.zeros_like(rgb)
    cnt = np.zeros(alpha.shape, np.float32)
    for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
        sh = np.roll(filled, (dy, dx), axis=(0, 1))
        sc = np.roll(rgb, (dy, dx), axis=(0, 1))
        acc += sc * sh[..., None]
        cnt += sh
    grow = (~filled) & (cnt > 0)
    rgb[grow] = acc[grow] / cnt[grow][:, None]
    filled |= grow
front = rgb.copy()
# anything still unfilled: neutral grey
front[~filled] = (200, 200, 200)

back = front.copy()
# the face (and its brows, eyes, mouth) becomes hair
rng = np.random.default_rng(3)
y0, y1, x0, x1 = 215, 425, 428, 655
# the back of the head: the picture's own hair strands, stretched over where the face was
strands = Image.fromarray(front[105:215, 410:680].astype(np.uint8)).resize((x1 - x0, y1 - y0), Image.BICUBIC)
back[y0:y1, x0:x1] = np.array(strands).astype(np.float32) * 0.82
# the scarf becomes shirt
redmask = (back[..., 0] > 140) & (back[..., 1] < 100) & (back[..., 2] < 100)
back[redmask] = shirt


def median_region(arr, x0, x1, y0, y1, size):
    crop = Image.fromarray(arr[y0:y1, x0:x1].astype(np.uint8)).filter(ImageFilter.MedianFilter(size))
    arr[y0:y1, x0:x1] = np.array(crop)


median_region(back, 415, 670, 470, 725, 21)  # pocket, placket, buttons
median_region(back, 380, 712, 725, 1020, 17)  # zip, front pockets, waistband button
atlas = np.concatenate([front, back], axis=1)
Image.fromarray(np.clip(atlas, 0, 255).astype(np.uint8)).save(OUT)
print("atlas", atlas.shape)


# ---- the hair shells: the picture's hair (colour from the picture, cut-out from its own outline)
CXP = 541
SC = 1.30 / 1321.0
yy, xx = np.mgrid[0:H, 0:W]
dark = orig_rgb.max(axis=2) < 150
side = np.abs(xx - CXP) > 0.105 / SC
hair = alpha & dark & ((yy < 275) | (side & (yy < 336)))
hair_img = Image.fromarray((hair * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.1))
front_alpha = np.array(hair_img)
# the back of the head: the same outline, plus the whole of the skull behind the face down to the nape
back_mask = hair.copy()
from PIL import ImageDraw
blob = Image.new("L", (W, H), 0)
dr = ImageDraw.Draw(blob)
dr.rounded_rectangle([430, 205, 652, 376], radius=70, fill=255)  # the skull behind the face, rounded down to the nape
rngb = np.random.default_rng(5)
for x in range(452, 632, 16):  # the nape ends in soft points, not a straight edge
    dr.polygon([(x, 368), (x + 16, 368), (x + 8 + int(rngb.integers(-4, 5)), 376 + int(rngb.integers(8, 28)))], fill=255)
back_mask |= np.array(blob) > 128
back_alpha = np.array(Image.fromarray((back_mask * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.6)))
# the back's colours: the picture's strands continued down over the nape (mirror-tiled, feathered into the original)
bx0, by0, bx1, by1 = 430, 205, 652, 412
src = front[100:205, 440:640].astype(np.uint8)
tile = np.concatenate([src, src[::-1], src, src[::-1]], axis=0)[: by1 - by0]
gen = np.array(Image.fromarray(tile).resize((bx1 - bx0, by1 - by0), Image.BICUBIC)).astype(np.float32)
wblob = np.array(blob.filter(ImageFilter.GaussianBlur(14))).astype(np.float32) / 255.0
hb = front.copy()
reg = hb[by0:by1, bx0:bx1]
w3 = wblob[by0:by1, bx0:bx1, None]
hb[by0:by1, bx0:bx1] = reg * (1 - w3) + gen * w3
hair_rgba = np.concatenate([
    np.dstack([front, front_alpha]),
    np.dstack([hb, back_alpha]),
], axis=1)
Image.fromarray(np.clip(hair_rgba, 0, 255).astype(np.uint8), "RGBA").save(OUT_HAIR)
print("hair atlas", hair_rgba.shape, "hair pixels", int(hair.sum()))
